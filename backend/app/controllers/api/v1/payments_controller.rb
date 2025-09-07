class Api::V1::PaymentsController < ApplicationController

  # create_payment
  def create_payment
    begin

      # payment_params
      # item_param
      item_param = payment_params[:item].to_s.gsub(/\s+/, '').downcase
      if item_param.blank?
        render json: { errors: { item: "Item is needed!"}}, status: :unprocessable_entity
        return
      else
        item_param = item_param.to_s.gsub(/\s+/, '').capitalize
      end
      
      # phone_param
      phone_param = payment_params[:phone].to_s.gsub(/\s+/, '')
      if phone_param.blank?
        render json: { errors: { phone: "Phone is required!"}}, status: :unprocessable_entity
        return
      else
        # phone_format
        phone_format = /\A(2541|2547)\d{8}\z/
        unless phone_param.match(phone_format)
          render json: { errors: { phone: "Invalid phone format!"}}, status: :unprocessable_entity
          return
        else
          phone_param = phone_param.to_s.gsub(/\s+/, '')
        end
      end

      # amount_param
      amount_param = payment_params[:amount]
      if amount_param.blank?
        render json: { errors: { amount: "Amount cannot be blank!"}}, status: :unprocessable_entity
        return
      else
        if amount_param <= 0
          render json: { errors: { amount: "Insufficient amount in your account!"}}, status: :unprocessable_entity
          return
        else
          amount_param = amount_param
        end
      end

      # create_payment
      created_payment = Payment.create(
        item: item_param,
        amount: amount_param,
        phone: phone_param,
        status: "Pending..."
      )

      if created_payment
        # send stk_push
        mpesa = MpesaService.new
        stk_response = mpesa.stk_push(
          amount_param,
          phone_param,
          created_payment.id.to_s,
          "Sending STK Push..."
        )

        # update checkout_request_id and status
        if stk_response
          created_payment.update(
            status: "Processing...",
            checkout_request_id: stk_response['CheckoutRequestID']
          )
        end
        render json: { message: "Payment created successfully with STK Push!", response: stk_response }, status: :created
      else
        render json: { error: "Error creating payment", info: created_payment.errors.full_messages }, status: :unprocessable_entity
      end
      
    rescue => e
      render json: { error: "Something went wrong!", message: e.message }, status: :internal_server_error
    end
    
  end

  # mpesa_callback
  def mpesa_callback
    begin
      # callback_data
      callback_data = JSON.parse(request.body.read)

      stk_callback = callback_data['Body']['stkCallback']

      result_code = stk_callback['ResultCode']
      checkout_request_id = stk_callback['CheckoutRequestID']

      if result_code == 0
        callback_metadata = stk_callback['CallbackMetadata']['Item']

        metadata = {}

        callback_metadata.each do |item|
          metadata[item['Name']] = item['Value']
        end

        mpesa_receipt = metadata['MpesaReceiptNumber']
        raw_date = metadata['TransactionDate'].to_s
        transaction_date = DateTime.strptime(raw_date, "%Y%m%d%H%M%S")

        payment = Payment.find_by(checkout_request_id: checkout_request_id)

        if payment
          payment.update!(
            transaction_date: transaction_date,
            status: "Completed...",
            mpesa_receipt_number: mpesa_receipt
          )

          render json: { message: "Mpesa transaction completed successfully!" }, status: :ok
        else
          render json: { error: "Payment not found!"}, status: :not_found
        end
        
      end
    rescue => e
      render json: { error: "Something went wrong!", message: e.message }, status: :internal_server_error
    end
    
  end
  
  # payment_params
  def payment_params
    params.require(:payment).permit(:item, :phone, :status, :amount)
  end
end
